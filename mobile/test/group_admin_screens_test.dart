import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/chat/presentation/group_admin_screens.dart';
import 'package:soco/localization.dart';

class _AdminApi extends DemoApi {
  final sent = <(String, Json?)>[];
  bool failWrites = false;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method != 'GET') {
      sent.add((path, body));
      if (failWrites) throw const ApiError('no', 500);
    }
    if (path.endsWith('/group-settings')) {
      return body ??
          {
            'requireApproval': true,
            'adminCanInvite': true,
            'adminCanApprove': false,
            'adminCanEditInfo': false,
          };
    }
    if (path.contains('/admin-audit')) {
      final now = DateTime.now().toUtc().toIso8601String();
      return path.contains('before')
          ? [
              {
                'id': 1,
                'actor': 'linh',
                'action': 'group.renamed',
                'details': {'before': 'A', 'after': 'B'},
                'createdAt': now,
              },
            ]
          : [
              for (var id = 51; id > 1; id--)
                {
                  'id': id,
                  'actor': 'mai',
                  'action': id == 51 ? 'invite.created' : 'member.left',
                  'details': null,
                  'createdAt': now,
                },
            ];
    }
    if (path.endsWith('/channels')) {
      return [
        {'id': 0, 'name': 'Thảo luận chung'},
        {'id': 8, 'name': 'ăn uống'},
      ];
    }
    if (path.endsWith('/channels/0/notifications')) {
      return body ?? {'muted': false};
    }
    if (path.endsWith('/channels/8/notifications'))
      return body ?? {'muted': true};
    if (path.endsWith('/notification-settings')) {
      return body ??
          {'messageNotifications': true, 'mentionNotifications': true};
    }
    return super.request(method, path, body);
  }
}

void main() {
  Future<void> pump(WidgetTester tester, Widget screen) async {
    tester.view
      ..physicalSize = const Size(320, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: screen));
    await tester.pumpAndSettle();
  }

  bool on(WidgetTester tester, String key) =>
      tester.widget<Switch>(find.byKey(ValueKey(key))).value;

  testWidgets('owner saves all permissions and a failure rolls back', (
    tester,
  ) async {
    final api = _AdminApi();
    await pump(
      tester,
      GroupPermissionsScreen(
        api: api,
        conversationId: 7,
        groupName: 'Trip',
        isOwner: true,
      ),
    );
    await tester.tap(
      find.byKey(const ValueKey('group-permission-adminCanApprove')),
    );
    await tester.pumpAndSettle();
    expect(api.sent.single.$2, {
      'requireApproval': true,
      'adminCanInvite': true,
      'adminCanApprove': true,
      'adminCanEditInfo': false,
    });

    api.failWrites = true;
    await tester.tap(
      find.byKey(const ValueKey('group-permission-requireApproval')),
    );
    await tester.pumpAndSettle();
    expect(on(tester, 'group-permission-requireApproval'), isTrue);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('admins see permissions but cannot change them', (tester) async {
    await pump(
      tester,
      GroupPermissionsScreen(
        api: _AdminApi(),
        conversationId: 7,
        groupName: 'Trip',
        isOwner: false,
      ),
    );
    final toggle = tester.widget<Switch>(
      find.byKey(const ValueKey('group-permission-requireApproval')),
    );
    expect(toggle.onChanged, isNull);
  });

  testWidgets('admin log filters and loads older entries', (tester) async {
    await pump(
      tester,
      GroupAuditScreen(api: _AdminApi(), conversationId: 7, groupName: 'Trip'),
    );
    await tester.tap(find.byKey(const ValueKey('group-audit-filter-links')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('group-audit-51')), findsOneWidget);
    expect(find.byKey(const ValueKey('group-audit-50')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('group-audit-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('group-audit-filter-all')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('group-audit-1')),
      900,
      maxScrolls: 20,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.textContaining('A → B'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('timed mute keeps mentions, channel switch is separate', (
    tester,
  ) async {
    final api = _AdminApi();
    await pump(
      tester,
      GroupNotificationsScreen(api: api, conversationId: 7, groupName: 'Trip'),
    );
    expect(on(tester, 'group-notify-channel-8'), isFalse);
    await tester.tap(find.byKey(const ValueKey('group-notify-channel-8')));
    await tester.pumpAndSettle();
    expect(api.sent.last.$2, {'muted': false});

    await tester.tap(find.byKey(const ValueKey('group-mute-240')));
    await tester.pumpAndSettle();
    expect(api.sent.last.$2, {
      'messageNotifications': true,
      'mentionNotifications': true,
      'muteMinutes': 240,
    });
    expect(on(tester, 'group-notify-messages'), isFalse);
    expect(on(tester, 'group-notify-mentions'), isTrue);
  });

  testWidgets('general channel notifications can be muted per member', (
    tester,
  ) async {
    final api = _AdminApi();
    await pump(
      tester,
      GroupNotificationsScreen(api: api, conversationId: 7, groupName: 'Trip'),
    );
    final key = const ValueKey('group-notify-channel-0');
    expect(tester.widget<Switch>(find.byKey(key)).value, isTrue);
    await tester.ensureVisible(find.byKey(key));
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
    expect(api.sent.single.$1, '/api/conversations/7/channels/0/notifications');
    expect(api.sent.single.$2, {'muted': true});
    expect(tester.widget<Switch>(find.byKey(key)).value, isFalse);
  });

  testWidgets('general channel uses the selected language', (tester) async {
    for (final (locale, label) in const [
      ('vi', 'Thảo luận chung'),
      ('en', 'General'),
      ('zh', '综合讨论'),
      ('ja', '全体の会話'),
      ('ko', '일반 대화'),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: UiTranslations(
            locale: locale,
            messages: locale == 'en' ? demoEnglishBundle : uiSourceMessages,
            child: GroupNotificationsScreen(
              api: _AdminApi(),
              conversationId: 7,
              groupName: 'Trip',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
    }
  });
}
